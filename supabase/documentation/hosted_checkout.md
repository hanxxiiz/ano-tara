# Hosted Checkout (Test Mode)

New subscription purchases use Xendit Payment Sessions (`PAY`, `PAYMENT_LINK`),
with Cards, Philippine e-wallets, Online Banking and QR Ph in the Test Mode account.
The creation request supplies an explicit `allowed_payment_channels` list using
the [official session API](https://docs.xendit.co/apidocs/create-session).
Over-the-counter channels are excluded. Xendit determines availability for PH/PHP
and the transaction amount. Express card-wallet buttons remain provider-owned;
see the Secure checkout redesign notes below.
The existing database catalog sets Plus PHP 199
per calendar month and Trip Pass PHP 99 for 30 days. No automatic recurring debit
is configured. Credentials remain in Edge Function secrets.

## Components

- `20261208120000_hosted_checkout.sql` extends `payments` with session ID, hosted
  URL, return target and unique captured payment ID. Old QR records are retained.
- `payments` authenticates every create/status/cancel action with `auth.getUser`.
  It reuses the existing reservation and status functions. Provider creation is
  dispatched once per reservation; an ambiguous creation requires reconciliation,
  rather than blindly creating another payable session.
- `payment-webhook` retains `x-callback-token` authentication and local correlation.
  Session completion triggers canonical session GET and independent captured
  payment GET. Amount, currency, country, channels, type, session identity and
  capture totals must match before the existing locked, idempotent activation RPC
  runs. Existing QR payments can still reconcile through their legacy path.
- `payment-return` is a navigation-only HTTPS bridge. It never settles a payment.
  Its target is stored server-side at creation and checked against the allowlist.
  A forged `outcome=success` cannot activate anything.
- Flutter opens the hosted URL in the system browser (same tab on web), polls
  status, rechecks on app resume, and handles authenticated cold/warm returns.
  In-app QR generation, QR instructions and simulation buttons are removed.
  Reusable app buttons, typography, plan cards and payment summary are retained.

## Return configuration

Mobile target: `anotara-checkout://return`. Registered in Android and iOS; app_links
owns deep-link dispatch. Existing Supabase signup callbacks remain registered.
Unauthenticated returns wait for login before retrieving the payment.

Web development: localhost and 127.0.0.1 origins are accepted, including dynamic
development ports. Return navigation uses `#/payment-return?payment_id=...` so
no special web hosting rewrite is needed.

For a future deployment set `PAYMENT_WEB_RETURN_ORIGINS` to a comma-separated list
of exact HTTPS origins, for example `https://your-approved-domain.example`.
No production origin is hardcoded and no Flutter web hosting is deployed here.
Never use a wildcard or add arbitrary origins.

Xendit return URLs point to:
`https://mfeoezkjndigezqrcehh.supabase.co/functions/v1/payment-return`
with local payment ID and success/cancel outcome. The browser return is a hint,
not evidence of successful payment. A cancel return can leave a session ACTIVE;
the user may resume it or explicitly cancel it through the authenticated API.

## Xendit webhook setup

In the Xendit **Test Mode** dashboard, configure both **Payment Session – Completed**
and **Payment Session – Expired** to:

`https://mfeoezkjndigezqrcehh.supabase.co/functions/v1/payment-webhook`

These deliver `payment_session.completed` and `payment_session.expired` events.
Keep the existing Payment Requests v3 topics until outstanding legacy QR payments
have settled. Unrelated authenticated dashboard samples are acknowledged without
provider calls or record writes. Database/provider errors for matched payments
still return 503 for retries. Keep `XENDIT_MODE=test` and the development secret
key plus `XENDIT_WEBHOOK_TOKEN` configured. There is no client simulation API.

The merchant name/logo shown by Xendit is controlled by the Xendit dashboard,
separately from Anotara's existing app branding.

## Local verification

`npm run test:payments` covers actual SQL migrations in embedded PostgreSQL and
mocked provider HTTP boundaries, including duplicate captures, cross-payment
capture reuse, cancellation/success races, session mismatch, forged returns,
origin allowlisting, unrelated callbacks and legacy QR reconciliation.

Flutter checks:

```powershell
flutter test test/subscription_usage_test.dart test/checkout_return_test.dart test/widget_test.dart
flutter build web --no-tree-shake-icons --no-wasm-dry-run
```

The current icon font has a zero-codepoint subsetting issue in a default release
web build. Disabling icon tree shaking builds successfully without changing the
app's icons. The Flutter web app was served on localhost only and was not deployed.

## Verified deployment and sandbox results (2026-12-08)

User-approved migration `20261208120000` was applied and recorded atomically.
Deployed versions: `payments` 4, `payment-webhook` 5, `payment-return` 2, all ACTIVE.
All gateway JWT checks are false intentionally: payment actions validate a user
JWT with Auth; the webhook validates the Xendit token; the bridge only redirects.
Remote checks confirmed client/anon provider recording is prohibited, direct
payment updates are prohibited, and the legacy local simulation remains disabled.

| Actual Xendit sandbox check | Result |
| --- | --- |
| Plus PHP 199 / GCash | Session COMPLETED; independently verified capture; subscription active for one calendar month |
| Trip Pass PHP 99 / PAYMAYA | Session COMPLETED; independently verified capture; subscription active for exactly 30 days |
| Completed callback replayed twice with the configured token | Both HTTP 200; original paid_at and plan_period_end unchanged |
| Cancel a real ACTIVE session via authenticated app API | Provider CANCELED; local cancelled; no subscription |
| Let a real session expire at the provider | Provider expiry reconciled to local expired; no subscription |
| Localhost Flutter web, verified paid return | Rendered Payment Successful with the confirmed amount and Plus plan |
| Localhost Flutter web, forged success on pending checkout | Rendered pending checkout; no activation |
| Localhost Flutter web, forged success on cancelled checkout | Rendered Checkout cancelled; no activation |
| Mobile HTTPS return bridge | HTTP 303 to the exact registered anotara-checkout scheme and payment ID |
| Missing user JWT / missing webhook token | HTTP 401 |

The wallet transactions were completed through Xendit's hosted sandbox and its
explicitly labeled eWallet Test Payment pages. No real money was processed.
Canonical session/capture data came from the actual Xendit API, not mocked data.
Representative provider sessions for audit: Plus `ps-6b1752441454799c938e3596`;
Trip Pass `ps-6b1752c3cb298d855632ce13`;
expiry `ps-6b17538a1454799c938e36ef`.

Xendit enforces at least ten minutes for session expiry. A 90-second fixture was
rejected; a replacement with ten minutes plus ten seconds was allowed to expire
naturally and verified afterwards. The rejected fixture was also cleaned up.

Callback replay tests used the real configured callback token held entirely
inside the temporary service-role-only test harness. They verify deployed
authentication/reconciliation and duplicate handling. They do not claim delivery
from the **new Session dashboard webhook topics**, which still need configuration
above; polling already reconciles actual provider results.

33 backend tests and 23 Flutter tests passed. Static analysis found no issues in
the changed Flutter checkout/return code and tests. Android debug APK and local
web release builds passed (web with icon tree shaking disabled). iOS configuration
was updated, but native device/browser handoff on physical Android/iOS devices
still requires a device check; an iOS build requires macOS/Xcode.

Disposable tagged test users/groups and their payment/subscription fixtures and
the temporary test harness are removed after verification; pre-existing user
records are retained. No live-mode switch or production web-domain deployment
was performed.

## Payment Session dashboard v1 event compatibility (2026-12-08)

Version 5 invocation logs showed HTTP 400 for the dashboard tests at
01:01:17.976Z and 01:01:27.313Z. The handler expected
`data.payment_session_id`, while those v1 samples supplied the session identifier
as `data.id`. The resulting undefined ID triggered `Invalid request ID` before
database lookup. API version v1 was already accepted for session events; the
embedded malformed payment_request_id was not the identifier to use.

Webhook version 6 accepts `data.id` and retains `data.payment_session_id`
compatibility. Both fields must agree if present. Existing ID validation is
unchanged. Session events never fall back to a payment_request_id. Local matching,
canonical session/capture verification, token authentication, database locks,
unique capture protection, and retryable processing failures remain in force.

36 backend tests passed, including the exact supplied sample fields, invalid and
conflicting identifiers, known local session verification despite misleading
payload fields, failed lookups/provider requests, and the legacy v3 routes.

A temporary service-role-only helper securely replayed the supplied sample
shapes using the real configured callback token against the deployed endpoint:

| Event | Version 5 | Version 6 |
| --- | --- | --- |
| payment_session.completed, v1, data.id ps-579c8d61f23fa4ca35e52da4 | 400 | 200 ignored |
| payment_session.expired, v1, same data.id | 400 | 200 ignored |
| payment_request.expiry, v3 unrelated sample | 200 ignored | 200 ignored |
| payment.capture, v3 unrelated sample | 200 ignored | 200 ignored |

Session samples retained the supplied `test_session` reference, ID/IDR, SAVE
type, and embedded `pr-8363892-f4d9-421c-dhdy-jdh9e30380` request ID. Full-record
fingerprints of payments and subscriptions were identical before and after both
replays. Missing/invalid callback tokens still returned 401. The replay helper
was removed from hosting and local source after verification. Webhook version 6
is ACTIVE with gateway JWT verification disabled, retaining handler token checks.
No migration, Flutter UI change, live-mode switch or payment transaction was
performed for this compatibility fix.

## All Philippine test channels and hosted Pay investigation (2026-12-08)

Deployed `payments` version 6 and `payment-webhook` version 8 remove the wallet-only
creation filter. PH/PHP, server catalog pricing and `PAY`/`PAYMENT_LINK` remain
fixed. Xendit now shows Cards, E-Wallet, Online Banking, Over the Counter and QR Ph
for the tested account. Availability and transaction limits remain provider-owned.
Existing issued links keep their original channel configuration; cancel an old
pending checkout through Anotara and start a new one to obtain the expanded list.

Canonical verification accepts an omitted/null/empty channel list as Xendit's
unrestricted default. An explicit list on an older session remains enforced.
Completion still requires independent provider payment GET: matching session,
reference and payment identities, PAY type, SUCCEEDED status, PH/PHP, exact
catalog amount, full capture total and a valid canonical channel code. Callback
authentication, authenticated user actions, unique captures and locked activation
are unchanged. No database migration or additional webhook topic is required.

The reported button is on Xendit's external checkout. Browser reproduction found
that clicking Pay with no payment method selected sends no payment request and
shows no validation message. The payment group must first be selected, followed
by the specific wallet/bank and any required fields. An omitted banking Name
produced `Name is required.` GCash selected correctly opened Xendit's eWallet
Test Payment page; pressing `Proceed to Pay` completed the sandbox transaction.
No selected-GCash failure was reproduced in Edge desktop or installed Chrome
with Pixel 7 mobile emulation. These are browser tests, not physical-device tests.
The provider's frontend was not modified. Existing Flutter layout and navigation
were retained; only wallet-specific copy and method-selection guidance changed.
The user's existing session `ps-6b17615ff2ce5b0d761f8494` was also checked through
a temporary fixed-session, read-only diagnostic: canonical status ACTIVE,
GCASH/PAYMAYA restriction, no latest payment request, no captured payment. Thus
no payment attempt had reached the provider for that session at inspection;
this does not by itself prove which browser-side interaction failed. The
diagnostic was removed immediately and the user's checkout was left intact.

Actual provider sandbox transactions, independently inspected before calling
the authenticated status endpoint, all received verified automatic activation:

| Channel | Plan | Provider session | Result |
| --- | --- | --- | --- |
| GCASH, Edge desktop | Plus PHP 199 | ps-6b176354f2ce5b0d761f8686 | Captured; one calendar month |
| QRPH, hosted QR and test-only provider simulation | Trip Pass PHP 99 | ps-6b176410eb5549a9521fad40 | Captured; exactly 30 days |
| CARDS, official frictionless test card | Plus PHP 199 | ps-6b1764501454799c938e468f | Captured; one calendar month |
| BPI_DIRECT_DEBIT, mock bank and payment OTP | Trip Pass PHP 99 | ps-6b17647a1454799c938e46be | Captured; exactly 30 days |
| GCASH, Chrome mobile emulation | Plus PHP 199 | ps-6b17664e1454799c938e4914 | Captured; one calendar month |

The generic banking OTP `123456` was rejected and left the payment pending with
no subscription. The documented payment OTP `222000` completed it. The official
[test card guide](https://docs.xendit.co/docs/cards-simulate-card-scenarios) and
[direct debit sandbox guide](https://help.xendit.co/hc/en-us/articles/4413720631577-How-to-testing-direct-debit-payment-method-via-API-on-test-mode)
were used. No real bank login, card or money was used. Hosted GCash and card
navigation reached the configured localhost return; no Flutter server was running
for these browser reproductions, so they do not claim a newly tested app render.

38 backend tests and 23 Flutter tests passed; analysis of both changed Flutter
screens passed. Additional channel regression cases reject incorrect identity,
type, region, currency, amount, partial capture, invalid channel and explicit-list
mismatch, and verify client-supplied pricing/region/channel overrides are ignored.
Final deployed user actions and webhook reject missing authentication with 401.
Repeated authenticated status and duplicate completion callbacks preserve the
subscription end dates. Provider webhook invocation logs show successful HTTP 200
delivery. Temporary test users/groups, their payment/subscription rows and the
service-role-only diagnostic are removed after verification. Pre-existing records
are retained. Test Mode remains enforced; Flutter web was not published.

## Secure checkout redesign and four channel groups (2026-12-08)

Selecting a paid plan now opens Secure checkout directly, without Review payment.
The screen presents a colored plan header, server-reserved subtotal and total,
free transaction fee, dashed total divider, four payment-method groups and fixed
Continue/Cancel buttons using existing app components. Plus retains its orange
header and Trip Pass its yellow header. Smaller screens scroll the details while
both actions remain accessible. Pending status polling, app-resume checks and
authenticated cold/warm returns remain in place; a manual status retry appears
after opening checkout, on return or after verification errors.

Success follows the supplied confirmation design, reusing the existing Iconsax
verification artwork through AppIcon (including Android's vector glyph support),
and AppButton styles. Its copy confirms the purchased plan is active. View
Subscription restores the existing subscription route or opens it when a cold
return has no subscription route to restore. Only verified paid status can open
this success screen.

`payments` version 7 now explicitly allows:

- Cards: `CARDS` (the account's hosted UI shows Visa, Mastercard, JCB).
- E-wallets: `GCASH`, `PAYMAYA`, `GRABPAY`, `SHOPEEPAY`.
- Banking: `BPI_DIRECT_DEBIT`, `BDO_EPAY`, `UBP_DIRECT_DEBIT`,
  `RCBC_DIRECT_DEBIT`, `BPI_RECURRING`, `UBP_EADA`.
- QR Ph: `QRPH`.

The hosted UI labels BPI_RECURRING as BPI eADA; the app's + more badge explains
BPI eADA and UnionBank eADA. This is still one-time PAY with saving DISABLED;
no recurring mandate or subscription debit is configured by Anotara. OTC codes
are excluded. Previously issued sessions keep their provider configuration and
remain verifiable, including paid transactions from the earlier unrestricted
policy. Start a new checkout to obtain the current selection.

An actual Xendit sandbox session with all twelve codes returned HTTP 201 and the
expected canonical list. Its browser preview showed only the four regular method
groups, all four wallets and six bank options; Over the Counter was absent. The
probe session `ps-6b176e1c2fdfd368e5fce54e` was canceled (HTTP 200, CANCELED) after
inspection and its temporary service-role-protected helper was removed. No local
payment or subscription record was created for that standalone probe.

**Remaining provider limitation:** Google Pay and Apple Pay still appear above
the regular groups on Xendit's hosted page. They are express card wallets using
the underlying CARDS channel, rather than separate entries that can be removed
from allowed_payment_channels. The official
[Google Pay documentation](https://docs.xendit.co/docs/google-pay) and
[Apple Pay documentation](https://docs.xendit.co/docs/apple-pay) state that they
appear automatically in supported hosted checkout environments. No documented
per-session disable switch was found. Removing CARDS would violate the requested
card support. Hiding these buttons requires a supported Xendit-side setting or
support confirmation; no undocumented request fields, proxying or DOM injection
were introduced. The Anotara screen itself advertises only the requested groups.

38 backend tests and 25 Flutter tests pass, including direct Plus/Trip Pass
navigation, visible actions at 355x755, hosted URL opening, cancelled/expired
states, canonical success and subscription navigation after a cold return.
Static analysis passes. Local browser design previews cover Plus, Trip Pass,
success and 320x640 layout. The actual Flutter web entry point builds successfully
with the existing icon-tree-shaking workaround; no Flutter website is published. Prices, provider
verification, token authentication and idempotent activation are unchanged. No
database migration or webhook reconfiguration is required.

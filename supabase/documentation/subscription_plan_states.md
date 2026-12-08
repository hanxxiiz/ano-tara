# Subscription plan states

Implementation: `20261208160000_subscription_plan_states.sql`, the existing
SubscriptionUsage/SubscriptionService, ChoosePlanScreen and PlanSelectionCard.
The checkout loader is now a centered CircularProgressIndicator.

## Requirements reviewed

The subscription requirements FR-9.1 to FR-9.5 in the SRS tab of
[Ano Tara Documents](https://docs.google.com/document/d/1BKOQFylbHu2x5QB0qIB-1V2Cl876VLT4UdtFM7qhLZ0/edit?tab=t.6m8lejrewws2)
describe organizer-owned subscriptions, Free limits, Plus upgrades, Trip Pass and
provider payment processing. An older design tab describes Trip Pass as a
first-purchase-only offer. The user's newer explicit renewal requirements take
precedence; the current catalog and checkout prices remain Plus PHP 199/month
and Trip Pass PHP 99/30 days. No quota or payment-provider redesign is included.

## Card behavior

| Effective state | Free | Plus | Trip Pass |
| --- | --- | --- | --- |
| Never subscribed | Current Plan, disabled | Get Plus | Get Trip Pass |
| Active Plus | Disabled, 65% opacity | Current Plan, full opacity | Already Covered by Plus, disabled, 65% opacity |
| Active Trip Pass | Disabled, 65% opacity | Upgrade to Plus | Current Plan, full opacity |
| Expired Plus | Current Plan, disabled | Renew Plan + Expired, full opacity | Get Trip Pass |
| Expired Trip Pass | Current Plan, disabled | Get Plus | Renew Plan + Expired, full opacity |

All cards stay visible. Existing card colors, typography, spacing and buttons
are retained. Screen surface, heading and top-bar text follow the active theme.
Upgrade confirmation explains that only successful payment replaces remaining
Trip Pass validity. Dismissing confirmation creates no checkout reservation.

Choose a Plan refreshes on app resume, every 30 seconds, after returning from
checkout, before starting checkout and at the known expiry boundary. It can
locally stop displaying an expired paid plan while a refresh is offline.
Manage Subscription also refreshes on resume, checkout return and expiry.
Timers use at most one-day delays to avoid browser timeout overflow.

## Storage and enforcement

The existing `subscriptions` table retains its UNIQUE(user_id) constraint.
`plan_history` is an additive JSON array of completed/replaced paid terms.
A server-side trigger appends the previous term only when a term is replaced,
truncating its effective end to the successful upgrade's activation time while
retaining the original scheduled end. Status-only changes and duplicate webhook
settlement do not append duplicate terms. Client writes remain revoked.

Available earlier history is recovered from existing paid payment records;
captures explicitly marked as late/review-only are excluded. Terms that were
overwritten before this migration and have no retained payment record cannot
be reconstructed. Current legacy paid rows are retained and count as expired
history when their period ends.

`anotara_get_subscription_usage()` keeps its existing quota fields and adds
`subscription_state`, `last_expired_plan_id`, and `last_expired_at`. The newest
expired effective term determines the renewal label, independent of array order.
History never grants entitlements: the existing entitlement helper requires a
current, active, unexpired subscription and otherwise supplies Free limits.

The existing creation RPC already rejects active-plan repurchases and Plus to
Trip Pass purchases, serializes per-user reservations and reuses pending payments.
Settlement now rechecks the effective plan as well: a late verified capture must
not replace an active equivalent/higher tier. Such a capture is recorded as paid
for reconciliation, with a review-required explanation, while retaining the
current subscription. Review-only captures show a reconciliation message instead
of falsely claiming that a new plan was activated. Trip Pass to Plus remains eligible. Failed/cancelled
payments do not change the current subscription. Renewed terms begin at verified
activation, using the existing normal catalog price and validity calculation.

## Validation and deployment status

The remote schema was read without mutation: current-row uniqueness and all
required functions match the migration's expected structure. The actual SQL
migrations pass 44 backend tests, including history backfill, all five states, renewal pricing,
pending reuse, activation dates, failed/cancelled upgrades, historical selection,
Free entitlements, permissions and late-capture eligibility.

40 Flutter tests pass, including all five states in light/dark themes, upgrade
confirmation, renewal navigation, expiry refresh, centered loading and review-only
captures. Static analysis reports no issues. The final web release build is
validated locally using the existing icon-tree-shaking workaround; no Flutter
website is published.

After the user's approval on 2026-12-08, migration
`20261208160000_subscription_plan_states.sql` was applied and recorded remotely.
Prerequisite function fingerprints were checked again before application.
Transaction-local before/after fingerprints verified that existing payment rows
and current subscription fields were unchanged; only the new history data was
added. Permission checks confirmed authenticated-only usage access and
service-role-only settlement.

A rollback-only remote smoke test exercised the real authenticated usage RPC
for all five states, Free quotas after expiry, active-plan purchase rejection,
normal renewal prices (199/99), Trip Pass upgrade eligibility and preservation
after failed settlement. All assertions passed and zero fixture users remained
after rollback. This tested database rules without contacting Xendit or executing
any financial transaction.

No Edge Function change or deployment is needed for these rules. Xendit remains
in Test Mode; its channel filter, canonical verification, callback authentication
and unique captures are retained.

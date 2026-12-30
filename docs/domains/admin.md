# Accounts, admin and operations

Accounts, sessions and rate limits, product analytics, support access, logs and settings.

Auth, quotas, admin tooling, feature flags, telemetry, email delivery, landing publication,
data export, and account deletion form the account boundary.

## Sessions and rate limits

Session tokens carry the session audience, `users.session_version`, and the original login
time. Password change/reset, admin resets, suspension, and "Sign out of all devices" increment
the version, revoking every outstanding token; a password change reissues one for the acting
device. Refresh cannot extend a session past `SESSION_MAX_LIFETIME_DAYS`.

Rate limits key on the real client: `request_identity.py` trusts `X-Forwarded-For` only for
requests attested by the nginx frontend's `TRUSTED_PROXY_SECRET`, at `TRUSTED_PROXY_HOPS`.
Production refuses to start without both. Uncaught database and application errors return the
standard JSON 500 from `blueprints/error_handlers.py`. See the
[proxy and sessions runbook](../architecture/PROXY_AND_SESSIONS_RUNBOOK.md).

## Billing

`services/billing_service.py` owns the paid plan; Stripe hosts checkout, card changes, invoices and cancelling.
Checkout uses Managed Payments: Stripe is the seller of record and handles tax, so don't add tax or payment-method
options to it; Stripe rejects them.
Stripe is the source of truth: every webhook locks the user and re-reads the customer's subscriptions, so repeated
or late events converge. `active`, `trialing` and `past_due` give the paid tier; anything else returns the account to
free, but only if `users.stripe_subscription_id` was set. Paid access an admin granted has none, and legacy never
changes. A downgrade deletes nothing. Requesting deletion, or an admin suspending or
deleting the account, stops renewal first and is refused if Stripe can't be reached; the final erasure deletes the Stripe customer or keeps the account for the next sweep. The `billing_enabled`
flag gates new purchases only. `GET /api/billing` and the portal stay open to someone who hasn't accepted new terms, so
they can still cancel. Prices are in `account_tiers.py` and must match the Stripe prices named in the environment.
Settings → Account shows the plan (`components/settings/PlanSection.jsx`, `hooks/useBilling.js`) and polls after checkout
until the webhook lands. A write refused with `quota_reached` offers Paid only when it can be bought and raises that
limit (`QuotaUpgradeOffer.jsx`). The iPhone shows the plan's state in the same words (`BillingPlan.swift`, checked by
`tests/fixtures/billing_plan_cases.json`) and never sells or links to it, as Apple requires its own purchases there.
See the [plan](../../planning/stripe-billing-2026-12.md).

## Product analytics

Product analytics is first-party. `services/tracking_plan.json` is the one list of events and their
typed properties (int/bool/enum/code; never free text): the server drops anything else, privacy.md
§2.3 must list exactly its events (`tests/unit/services/test_tracking_plan.py`), and every client call
site must name a planned event (`utils/__tests__/trackingPlan.test.js`). Signed-in events
(`utils/telemetry.js` → `product_events`) carry an in-memory visit id and app version and stop for
Global Privacy Control, Do Not Track or Settings → General → Privacy (`preferences.usage_analytics`,
also enforced on the server). Landing, demo and waitlist events (`utils/publicTelemetry.js` →
`POST /api/public/telemetry` → `web_events`) are anonymous: nothing on the device, visitors counted by
a daily-salted hash (`services/web_telemetry_service.py`); UTM/referrer travel to the demo in its links
(`utils/visitAttribution.js`) and onto the waitlist request and then `users.acquisition_source`. The KPI is
Weekly Active Practitioners (accounts completing a session in an ISO week); Admin → Usage shows it with
traffic, the conversion funnel and feature use (`services/growth_metrics_service.py`). The BigQuery export
adds `web_events` and `event_logs.owner_user_id` and deletes erased accounts' warehouse rows
(`analytics_erasures`). Once exported, product and web events older than a 35-day live window are
flushed from Postgres (`flush_exported` in `services/analytics_export_service.py`; never before they
reach BigQuery); the retention job keeps the published 180/90-day ceilings, and Admin → Usage shows the
database against its quota (`DATABASE_STORAGE_QUOTA_MB`) and activity-history size by event type.
See [Product analytics](../../planning/product-analytics-tracking-2026-11.md) and
[Postgres flush](../../planning/analytics-postgres-flush-2026-11.md). Admin → Overview is split into sub-tabs (Summary, Acquisition, Engagement, Users, Events, System; `?view=`
keeps the open one) over a single usage query (`components/admin/UsagePanel.jsx`), with compact tables and
charts from `UsageViews.module.css`; see [Overview sub-tabs](../../planning/admin-overview-subtabs-2026-11.md).
System loads storage from its own `GET /api/admin/usage/storage` and warns when the export or retention
job has no success in 48 hours (`data_retention_state` / `analytics_export_state`). The export job applies
the BigQuery dedupe and reporting views in `services/analytics_views.sql` after each run. The funnel splits
into a public stage (independent counts) and a cohort stage (the window's sign-ups), rating steps only
within a stage. See [Audit fixes](../../planning/analytics-audit-fixes-2026-11.md). Operational event history is
retained for admin analytics and export according to the documented retention controls.

## Support access and logs

Support access (plan `planning/admin-support-access-2026-12.md`): an admin views another account as its owner
through an explicit, scoped support session, not unrestricted impersonation. Admin → Users → Read/Write starts
one (`POST /api/admin/support-sessions`, `services/admin_support_service.py`, table `admin_support_sessions`,
8 h, ended by Exit); the client keeps it in this tab's sessionStorage (`client/src/support/supportSession.js`)
and names it in the `X-Support-Session` header on every request except `/api/auth/` and `/api/admin/`.
`token_required` hands such requests to `blueprints/support_access.py`, which serves them as the **viewed
user** (so user-wide reads such as goal levels and the fractal list match the owner's) unless the blueprint is
in `SUPPORT_DENIED_BLUEPRINTS` (account, auth, devices, storage, sync, agents, telemetry, admin); a root in the
path or `?root_id=` must be the target's; read-only sessions refuse writes. Audit rows: one at start, one at
end, one per write (`support_write`); reads add none. Events made in a session carry `support_session_id`
(`services/events.py` → `event_logs.support_session_id`), and owners see only `changed_by_support` in logs
and the goal timeline. Client: entering and leaving clear the query cache; while a session is open there is
no outbox, persisted cache, service worker, AI agent, onboarding or native reminders; `SupportBanner` names
the account with Exit; `useCanEdit()` hides create/edit controls in read-only and the request guard blocks
the rest. The viewed account's saved Goals views and completed colours come with the session.
`tests/integration/test_support_access.py` walks the URL map so every protected route is classified.
The Logs page (admin-only route) reads owner-scoped event history; only admins can clear a fractal's
complete log history, after explicit confirmation regardless of filters. `useLogsData` owns that
mutation and invalidates paginated and infinite history and the activity chart through the shared
`logsRoot` query key. `GET /api/<root>/logs/activity` (`LogService.get_activity_series`) returns event
counts per local day or hour (`date_trunc` on the timestamp converted to the request's `tz`; ranges up
to 366 days daily, 14 hourly; empty buckets filled; DST-aware), split into the domains in
`ACTIVITY_DOMAINS` by event-type prefix. `GET /api/<root>/logs` accepts the same `tz`, so YYYY-MM-DD
bounds are whole local days and the table matches a chart bucket; each log carries its `domain`.

## Settings

Settings (`components/modals/SettingsModal.jsx`) is a shell over one component per section in
`components/settings/`, built from `SettingsSection`/`SettingsRow` (label and help left, control
right, stacking on phones) and `atoms/Switch`. Desktop uses a vertical ARIA tablist (arrow keys,
Home/End); phones get a list that drills into one section. `useVisibleSettingsSections` hides AI
Connections unless an AI flag is on or the user still has a connection to revoke, and Goal
Characteristics outside a fractal (opened from Selection, `inFractal={false}`); a `?settings=`
deep link to a hidden section falls back to General until it becomes visible.

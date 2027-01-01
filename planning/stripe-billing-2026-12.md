# Stripe billing: Free and Paid at $5 a month

Branch: `feat/stripe-billing`, from `origin/main` (db5f909b). No application code is written yet.

## Context

The app has free, paid and legacy tiers with enforced quotas, but an admin sets the tier by hand and nobody can pay.
This adds a self-serve $5/month subscription: Stripe Checkout to buy, Stripe's Customer Portal to manage, and
webhooks that set the tier.

Stripe's planner agrees with this design: hosted Checkout, flat-rate prices, Customer Portal, Smart Retries.

## Grade today: D+

| Part | Grade | Why |
|---|---|---|
| Quotas and tiers | A | Enforced in the services, editable in admin |
| Billing data | D | Stripe ID and status columns exist, but nothing writes them |
| Buying and managing | F | Settings shows only "Paid plan / Subscription: none" |
| Paid value | B | Paid holds about 10 years of regular use; Free holds 3 to 5 months. Nothing in the app says so |
| Legal | C | Terms anticipate paid plans; privacy says there is no payment processing |

S+ means the tier always agrees with Stripe, no one is charged after deleting their account, upgrading takes one
step from the limit that blocked the user, and every platform shows the same plan state.

## Decisions

1. **Currency (confirmed):** US$5 a month.
2. **Annual price (confirmed):** US$48 a year.
3. **iPhone (confirmed):** plan state only at first. Apple in-app purchase is separate work.
4. **Storage (confirmed):** keep 100 MB on Paid and don't sell on storage. In local data, one regular user's 503
   sessions over a year used about 2.1 MB of quota. Filling Paid's count limits at that pattern takes about 21 MB.
   Sell the history limits (200 against 5,000 sessions) and the extra fractals.
5. **Database (confirmed):** stay on Supabase Free at launch and add a nightly dump. Move to Pro at 6 paying
   subscribers or 300 MB, whichever comes first.

6. **Warm backend (confirmed):** not at launch. The first paying subscriber triggers `--min-instances 1` on
   `fractal-backend` (about $10 a month). The billing service writes an ops event for it.

## Phase 1: backend

- `requirements.txt`: pinned Stripe SDK. Use a `StripeClient` instance and a restricted key.
- `config.py`: `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `STRIPE_PRICE_MONTHLY`, `STRIPE_PRICE_ANNUAL`. Production
  validates them only when billing is configured.
- `services/feature_flag_service.py`: `billing_enabled`, off by default. It gates new purchases only; webhooks and
  the portal keep working when it is off.
- Migration:
  - unique index on `users.stripe_customer_id`
  - `subscription_interval`, `subscription_period_end`, `subscription_ends_at`
  - no webhook ledger: each event re-reads Stripe under the user's row lock, so repeats and late events converge
  - `paid_amount_cad_cents` stays; it is unused, and dropping it is a separate contract migration
- `services/billing_service.py` owns:
  - **Checkout:** subscription mode, server-chosen price, idempotency key, one customer per user. Refuse if the user
    already has a live subscription, is legacy, or has requested deletion. Omit `payment_method_types`.
  - **Portal:** card changes, invoices and cancelling at period end.
  - **Sync:** lock the user, fetch the current subscription from Stripe, then apply it. Out-of-order and repeated
    events then converge on the same result.
- `blueprints/billing_api.py`: `POST /api/billing/checkout`, `POST /api/billing/portal`, `POST /api/billing/webhook`, `GET /api/billing`.
  Follow the Resend webhook in `blueprints/public_api.py`: raw body, signature check, 400 on a bad signature, 500 to retry.
- Add the billing blueprint to `SUPPORT_DENIED_BLUEPRINTS`.

### Rules

| Stripe status | Tier |
|---|---|
| `active`, `trialing` | paid |
| `past_due` | paid while Stripe retries, with a warning |
| `canceled`, `unpaid`, `paused`, `incomplete_expired` | free |
| `incomplete` | no change |

- A webhook downgrades only a user whose stored subscription ID matches. It never changes legacy accounts or paid
  access granted by an admin.
- A tier change moves the storage limit only if it is still the old tier's default.
- Downgrading deletes nothing. Over-limit accounts keep their data and can't add more.
- Suspending or deleting an account in admin stops renewal too: someone who can't sign in can't cancel.
- Requesting account deletion stops renewal; the paid period runs out, so undoing the deletion keeps it. The final erasure deletes the Stripe customer, and a Stripe
  failure leaves the account queued for retry.

### Webhook events

- `checkout.session.completed`, `checkout.session.async_payment_succeeded`
- `customer.subscription.created`, `.updated`, `.deleted`
- `invoice.paid`, `invoice.payment_failed`
- `charge.refunded`, `charge.dispute.created`, `radar.early_fraud_warning.created`: write an ops event for review

### Invoicing

Stripe creates an invoice for every subscription payment, and the portal lists them. No separate invoicing code.

## Phase 2: clients

- **Web desktop:** in `AccountSettings.jsx`, the plan card shows price, renewal or end date, and Upgrade or Manage.
  On return from Checkout, poll account usage until the webhook lands. Quota errors offer Upgrade.
- **Web mobile:** same card, stacked, with full-width buttons at 360 and 390 px. Return to the same settings section.
- **iPhone:** `SettingsView.swift` shows the same plan state and dates. It sells nothing: buying there needs Apple in-app
  purchase, which is its own scheduled work (`apple/api-coverage.json` records why checkout isn't called).
- **Mac:** open Checkout and the portal in the system browser.
- **Admin:** show Stripe status and a link to the customer.

## Phase 3: launch

Two PRs. The app has no users yet, so the new terms take effect when they deploy, without the 30-day notice.

**Operations:** nightly backup job, alerts, and a backup runbook that matches the Free plan.

1. Give the runtime account write access to the backup bucket, then merge.
2. Set up the job's trigger and the alerts (`docs/architecture/BACKUP_RESTORE_RUNBOOK.md` §2, `infra/alerts/README.md`).
3. Do one restore drill from a nightly dump (§4c) and log it.

**Launch:** terms 1.2, privacy 1.5 and the price on the landing page. What is left before anyone can buy:

1. Have the terms and privacy changes read by someone qualified.
2. Live Stripe account:
   - Finish activation, set the support email and statement descriptor, and turn on Managed Payments. Canada is
     supported, but Stripe reviews each account. Link's support asks the seller about some refunds by email and may
     refund without an answer after 48 hours, so use an inbox someone reads.
   - Create the product with tax code `txcd_10103000` and two USD prices, tax exclusive: 500 a month, 4800 a year.
   - Save the portal settings: update cards, see invoices, cancel at period end. Pausing and switching plans off.
   - Turn on Smart Retries, failed-payment emails and renewal reminders, and cancel when retries run out.
   - Add the webhook `https://my.fractalgoals.com/api/billing/webhook` with the events listed above.
   - Create a restricted key: write access to Customers, Checkout Sessions, Subscriptions and Customer portal.
3. Create four secrets, typing each value at the prompt so it stays out of the shell history: `STRIPE_SECRET_KEY`,
   `STRIPE_WEBHOOK_SECRET`, `STRIPE_PRICE_MONTHLY`, `STRIPE_PRICE_ANNUAL`.
   `read -rs V; printf %s "$V" | gcloud secrets create STRIPE_SECRET_KEY --data-file=-; unset V`
4. Only then name them in `cloudbuild.yaml` and merge: **a deploy fails if a secret it names is missing.** The backend
   needs all four. The `data-retention` job needs `STRIPE_SECRET_KEY`, since erasing an account deletes its customer.
5. Prove the billing alert (`infra/alerts/README.md`).
6. Turn on `billing_enabled` in Admin, buy the plan with a real card, check the account turns Paid, then refund and
   cancel in Stripe and check it returns to Free. If anything is wrong, turn the flag off: nobody else can buy, and
   existing subscribers can still manage and cancel.
7. At the first subscriber, keep the backend warm (the alert says how).

Ship as four PRs: one for each of the first two phases, and one for each part of the third.
Keep each under about 800 hand-written lines.

## Verification

- Integration tests: bad signature, repeated event, out-of-order events, every status above, admin-granted and legacy
  accounts, double Checkout, another user's customer, support sessions, deletion with Stripe down.
- Stripe sandbox with a test clock: buy, renew, fail a payment, recover, cancel, expire.
- Walk through purchase and cancellation on desktop, at 360 and 390 px, and on the iPhone simulator.
- `./run-tests.sh sync-generated`, `./run-tests.sh typecheck`, `./run-tests.sh changed`.
- Fresh-context review, required for the migration and account changes.
- Update `docs/domains/admin.md`; save the confirmed plan in `planning/`.

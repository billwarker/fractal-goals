"""Paid subscriptions through Stripe: buying, managing, and keeping the account's tier in step.

Stripe is the source of truth. Every change re-reads the customer's subscriptions while holding the
user's row lock, so repeated or out-of-order webhooks converge on the same state and need no ledger.
Paid access an admin granted has no recorded subscription, and is never taken away here.
"""
import datetime
import logging

import stripe
from sqlalchemy import text
from sqlalchemy.exc import OperationalError

from account_tiers import PAID_PRICES, PAID_PRICE_CURRENCY, TIER_FREE, TIER_LEGACY, TIER_PAID
from config import config
from models import User, format_utc
from services.feature_flag_service import FeatureFlagService
from services.ops_log import log_ops_event
from services.quota_service import QuotaService
from services.service_types import JsonDict, ServiceResult

logger = logging.getLogger(__name__)

BILLING_FLAG = "billing_enabled"
# Groups this app's Checkout sessions in the Stripe Dashboard.
INTEGRATION_IDENTIFIER = "fractal_goals_paid_kqzvhwtm"
# The backend is one worker with four threads, and these calls hold the user's row: fail fast. Stripe
# resends webhooks, and people press the button again.
REQUEST_TIMEOUT_SECONDS = 8
LOCK_TIMEOUT = "5s"
LOCK_NOT_AVAILABLE = "55P03"

# past_due keeps access while Stripe retries the card.
ENTITLED_STATUSES = frozenset({"active", "trialing", "past_due"})
# These can still be brought back to life, so a second subscription would charge twice.
OPEN_STATUSES = ENTITLED_STATUSES | {"unpaid", "paused"}

SYNC_EVENTS = frozenset({
    "checkout.session.completed",
    "checkout.session.async_payment_succeeded",
    "customer.subscription.created",
    "customer.subscription.updated",
    "customer.subscription.deleted",
    "invoice.paid",
    "invoice.payment_failed",
})
# Money moved or is at risk, which needs a person. Nothing changes automatically.
REVIEW_EVENTS = frozenset({
    "charge.refunded",
    "charge.dispute.created",
    "radar.early_fraud_warning.created",
})


class BillingUnavailable(RuntimeError):
    """Stripe isn't configured, or didn't answer."""


class BillingWebhookVerificationError(RuntimeError):
    """The webhook wasn't signed by Stripe."""


def stripe_client() -> stripe.StripeClient:
    if not config.STRIPE_SECRET_KEY:
        raise BillingUnavailable("Stripe is not configured")
    return stripe.StripeClient(
        config.STRIPE_SECRET_KEY,
        max_network_retries=0,
        http_client=stripe.RequestsClient(timeout=REQUEST_TIMEOUT_SECONDS),
    )


def _is_missing_customer(exc: stripe.StripeError) -> bool:
    # param tells it apart from a missing subscription or price, which must not pass for "nothing to cancel".
    return exc.code == "resource_missing" and getattr(exc, "param", None) == "customer"


def _error(message: str, code: str) -> JsonDict:
    return {"error": message, "code": code}


def _from_timestamp(value):
    if not value:
        return None
    return datetime.datetime.fromtimestamp(value, datetime.timezone.utc).replace(tzinfo=None)


class BillingService:
    def __init__(self, db_session):
        self.db_session = db_session

    # ----- What the client shows -----

    def get_plan(self, user_id: str) -> ServiceResult[JsonDict]:
        user = self.db_session.get(User, user_id)
        if not user:
            return None, "User not found", 404
        return {
            "tier": QuotaService.normalize_tier(user.membership_tier),
            "can_subscribe": self._purchase_block(user) is None,
            "can_manage": bool(user.stripe_customer_id and config.STRIPE_SECRET_KEY),
            "prices": [
                {"interval": interval, "amount": amount, "currency": PAID_PRICE_CURRENCY}
                for interval, amount in PAID_PRICES.items()
            ],
            "paid_limits": QuotaService(self.db_session).get_tier_default_limits()[TIER_PAID],
            "subscription": self.subscription_summary(user),
        }, None, 200

    @staticmethod
    def subscription_summary(user: User) -> JsonDict:
        return {
            "status": user.subscription_status or "none",
            "interval": user.subscription_interval,
            "period_end": format_utc(user.subscription_period_end),
            "ends_at": format_utc(user.subscription_ends_at),
        }

    @staticmethod
    def dashboard_url(user: User) -> str | None:
        """The customer's page in Stripe, for admins."""
        if not user.stripe_customer_id:
            return None
        # Restricted and secret keys both name their mode: rk_test_…, sk_live_….
        mode = "" if "_live_" in (config.STRIPE_SECRET_KEY or "") else "test/"
        return f"https://dashboard.stripe.com/{mode}customers/{user.stripe_customer_id}"

    def _purchase_block(self, user: User) -> tuple[JsonDict, int] | None:
        """Why this account can't start a subscription, as (error, status), or None if it can."""
        if not config.billing_configured() or not FeatureFlagService(self.db_session).is_enabled(BILLING_FLAG):
            return _error("Paid plans aren't available yet", "billing_unavailable"), 503
        if user.erasure_requested_at is not None:
            return _error("This account is scheduled for deletion", "account_deletion_scheduled"), 409
        if QuotaService.normalize_tier(user.membership_tier) in (TIER_PAID, TIER_LEGACY):
            return _error("This account already has full access", "already_paid"), 409
        if user.subscription_status in OPEN_STATUSES:
            return _error("This account already has a subscription", "subscription_exists"), 409
        return None

    # ----- Stripe-hosted pages -----

    def create_checkout_session(self, user_id: str, interval: str) -> ServiceResult[JsonDict]:
        try:
            try:
                return self._start_checkout(user_id, interval)
            except stripe.InvalidRequestError as exc:
                if not _is_missing_customer(exc):
                    raise
            # Deleted at Stripe, so this account needs a new customer before it can ever buy again.
            user = self.lock_user(user_id)
            if user:
                user.stripe_customer_id = None
                self.db_session.commit()
            return self._start_checkout(user_id, interval)
        except stripe.StripeError as exc:
            raise BillingUnavailable("Stripe could not start checkout") from exc

    def _start_checkout(self, user_id: str, interval: str) -> ServiceResult[JsonDict]:
        # The lock makes two clicks take turns, so they share one customer and one open checkout.
        user, error, status = self._lock_buyer(user_id)
        if not user:
            return None, error, status
        client = stripe_client()
        if not user.stripe_customer_id:
            user.stripe_customer_id = client.v1.customers.create(
                {"email": str(user.email), "metadata": {"user_id": user_id}},
            ).id
            # Saved before anyone can pay, so every webhook finds its account. That releases the
            # lock, and the account may have been closed since: check again.
            self.db_session.commit()
            user, error, status = self._lock_buyer(user_id)
            if not user:
                return None, error, status
        customer_id = str(user.stripe_customer_id)
        # In this order: once no checkout is open, no payment can land after the subscriptions are read.
        self._close_checkouts(client, customer_id)
        for sub in self._subscriptions(client, customer_id):
            if sub["status"] in OPEN_STATUSES:
                return None, _error("This account already has a subscription", "subscription_exists"), 409
            if sub["status"] == "incomplete":
                client.v1.subscriptions.cancel(sub["id"])
        session = client.v1.checkout.sessions.create({
            "mode": "subscription",
            "customer": customer_id,
            "client_reference_id": user_id,
            "line_items": [{"price": config.stripe_price_id(interval), "quantity": 1}],
            # Stripe is the seller of record: it charges and files sales tax, and answers disputes.
            # Only a subscription bought this way is covered; it can't be switched on later.
            "managed_payments": {"enabled": True},
            "integration_identifier": INTEGRATION_IDENTIFIER,
            "success_url": self._return_url("success"),
            "cancel_url": self._return_url("cancelled"),
        })
        return {"url": session.url}, None, 200

    def _lock_buyer(self, user_id: str) -> ServiceResult[User]:
        """(user, None, 200) holding the row, or (None, error, status) when this account can't buy."""
        user = self.lock_user(user_id)
        if not user:
            return None, "User not found", 404
        blocked = self._purchase_block(user)
        if blocked:
            return None, blocked[0], blocked[1]
        return user, None, 200

    def create_portal_session(self, user_id: str) -> ServiceResult[JsonDict]:
        user = self.db_session.get(User, user_id)
        if not user:
            return None, "User not found", 404
        if not user.stripe_customer_id:
            return None, _error("This account has no subscription to manage", "no_subscription"), 409
        try:
            session = stripe_client().v1.billing_portal.sessions.create({
                "customer": user.stripe_customer_id,
                "return_url": self._return_url("managed"),
            })
        except stripe.StripeError as exc:
            raise BillingUnavailable("Stripe could not open the billing portal") from exc
        return {"url": session.url}, None, 200

    @staticmethod
    def _return_url(outcome: str) -> str:
        return f"{config.APP_BASE_URL.rstrip('/')}/?settings=account&billing={outcome}"

    # ----- Webhooks -----

    def process_webhook(self, *, body: bytes, signature: str | None) -> JsonDict:
        if not config.STRIPE_WEBHOOK_SECRET:
            raise BillingUnavailable("The Stripe webhook secret is not configured")
        try:
            event = stripe_client().construct_event(body, signature, config.STRIPE_WEBHOOK_SECRET).to_dict()
        except (ValueError, stripe.SignatureVerificationError) as exc:
            raise BillingWebhookVerificationError(str(exc)) from exc

        event_type = event["type"]
        subject = event["data"]["object"]
        if event_type in REVIEW_EVENTS:
            log_ops_event(
                "billing.review_needed", level="warning", type=event_type,
                stripe_event_id=event["id"], stripe_object_id=subject.get("id"),
            )
            return {"processed": True, "event_type": event_type}
        if event_type not in SYNC_EVENTS or not subject.get("customer"):
            return {"processed": False, "event_type": event_type}
        return {"processed": self.sync_customer(subject["customer"]), "event_type": event_type}

    # ----- Keeping the account in step -----

    def sync_customer(self, customer_id: str) -> bool:
        """Bring the account in line with Stripe. False when no account has this customer."""
        user = self._lock(User.stripe_customer_id == customer_id)
        if user and (user.erasure_requested_at is not None or user.is_active is False):
            # Backstop for a payment that landed while the account was being closed.
            self.stop_renewal(user)
        if not user:
            # Erased accounts still get the closing events of their subscription.
            self.db_session.rollback()
            log_ops_event("billing.unknown_customer", stripe_customer_id=customer_id)
            return False
        try:
            subscriptions = self._subscriptions(stripe_client(), customer_id)
        except stripe.StripeError as exc:
            raise BillingUnavailable("Stripe could not be read") from exc

        tier_change = self._apply(user, subscriptions)
        self.db_session.commit()
        if sum(sub["status"] in ENTITLED_STATUSES for sub in subscriptions) > 1:
            log_ops_event("billing.review_needed", level="warning", type="two_subscriptions", user_id=user.id)
        if tier_change:
            log_ops_event(
                "billing.tier_changed", user_id=user.id, status=user.subscription_status,
                **{"from": tier_change[0], "to": tier_change[1]},
            )
            if tier_change[1] == TIER_PAID and self._subscriber_count() == 1:
                # The agreed moment to keep the backend warm (planning/stripe-billing-2026-12.md).
                log_ops_event("billing.first_subscriber", level="warning", user_id=user.id)
        return True

    def _apply(self, user: User, subscriptions: list[JsonDict]):
        """Record the subscription that counts. Returns (old, new) when the tier changed."""
        entitled = [sub for sub in subscriptions if sub["status"] in ENTITLED_STATUSES]
        had_subscription = bool(user.stripe_subscription_id)
        current = max(entitled or subscriptions, key=lambda sub: sub["created"], default=None)

        items = current["items"]["data"] if current else []
        period_end = max((item["current_period_end"] for item in items), default=None)
        user.subscription_status = current["status"] if current else "none"
        user.subscription_interval = items[0]["price"]["recurring"]["interval"] if items else None
        user.subscription_period_end = _from_timestamp(period_end)
        user.subscription_ends_at = _from_timestamp(
            current.get("cancel_at") or (period_end if current.get("cancel_at_period_end") else None)
        ) if current else None
        # Only an entitling subscription is recorded: it is what tells paid access
        # bought here from paid access an admin granted.
        user.stripe_subscription_id = current["id"] if current and entitled else None

        if entitled:
            return self._set_tier(user, TIER_PAID)
        return self._set_tier(user, TIER_FREE) if had_subscription else None

    def _set_tier(self, user: User, tier: str):
        previous = QuotaService.normalize_tier(user.membership_tier)
        if previous in (tier, TIER_LEGACY):
            return None
        storage_limits = QuotaService(self.db_session).get_tier_storage_limits()
        if user.storage_limit_bytes == storage_limits[previous]:
            user.storage_limit_bytes = storage_limits[tier]
        user.membership_tier = tier
        return previous, tier

    # ----- Closing an account -----

    def stop_renewal(self, user: User) -> None:
        """Make sure nothing more is charged. A paid-up period runs out, so undoing the closure keeps it.

        Hold the user's row (lock_user) until the closure is committed, or a checkout can start in between.
        """
        customer_id = user.stripe_customer_id
        if not customer_id:
            return
        try:
            client = stripe_client()
            self._close_checkouts(client, customer_id)
            for sub in self._subscriptions(client, customer_id):
                if sub["status"] in ("active", "trialing"):
                    if not sub.get("cancel_at_period_end") and not sub.get("cancel_at"):
                        client.v1.subscriptions.update(sub["id"], {"cancel_at_period_end": True})
                elif sub["status"] in OPEN_STATUSES | {"incomplete"}:
                    client.v1.subscriptions.cancel(sub["id"])
        except stripe.StripeError as exc:
            if not _is_missing_customer(exc):
                raise BillingUnavailable("Stripe could not cancel the subscription") from exc

    @staticmethod
    def update_email(user: User) -> None:
        """Best effort: receipts and failed-payment emails should follow the account's address."""
        if not user.stripe_customer_id:
            return
        try:
            stripe_client().v1.customers.update(user.stripe_customer_id, {"email": str(user.email)})
        except (stripe.StripeError, BillingUnavailable):
            logger.warning("Stripe still has the old email for user_id=%s", user.id, exc_info=True)

    @staticmethod
    def delete_customer(user: User) -> None:
        """Remove the person from Stripe, which cancels anything still running. Safe to repeat."""
        if not user.stripe_customer_id:
            return
        try:
            stripe_client().v1.customers.delete(user.stripe_customer_id)
        except stripe.InvalidRequestError as exc:
            if exc.code != "resource_missing":
                raise BillingUnavailable("Stripe could not delete the customer") from exc
        except stripe.StripeError as exc:
            raise BillingUnavailable("Stripe could not delete the customer") from exc

    # ----- Reads -----

    def lock_user(self, user_id: str) -> User | None:
        return self._lock(User.id == user_id)

    def _lock(self, criterion) -> User | None:
        """The user's row, held until commit. key_share lets other tables keep adding rows for this user."""
        self.db_session.execute(text(f"SET LOCAL lock_timeout = '{LOCK_TIMEOUT}'"))
        try:
            return self.db_session.query(User).filter(criterion).populate_existing().with_for_update(
                key_share=True,
            ).first()
        except OperationalError as exc:
            if getattr(exc.orig, "pgcode", None) != LOCK_NOT_AVAILABLE:
                raise
            self.db_session.rollback()
            raise BillingUnavailable("Another billing change is still running for this account") from exc

    @staticmethod
    def _close_checkouts(client: stripe.StripeClient, customer_id: str) -> None:
        """Expire open checkouts. One paid at this moment refuses, and the caller's error asks for a retry."""
        for session in client.v1.checkout.sessions.list({"customer": customer_id, "status": "open"}).data:
            client.v1.checkout.sessions.expire(session.id)

    def _subscriber_count(self) -> int:
        return self.db_session.query(User.id).filter(User.stripe_subscription_id.isnot(None)).limit(2).count()

    @staticmethod
    def _subscriptions(client: stripe.StripeClient, customer_id: str) -> list[JsonDict]:
        page = client.v1.subscriptions.list({"customer": customer_id, "status": "all", "limit": 100})
        return [sub.to_dict() for sub in page.data]

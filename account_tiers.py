"""Shared account tier constants.

Keep backend validation, quota behavior, and admin serialization on the same
contract so new tiers do not become scattered string literals.
"""

TIER_FREE = "free"
TIER_PAID = "paid"
TIER_LEGACY = "legacy"

ACCOUNT_TIERS = (TIER_FREE, TIER_PAID, TIER_LEGACY)
FINITE_QUOTA_TIERS = (TIER_FREE, TIER_PAID)
UNLIMITED_QUOTA_TIERS = (TIER_LEGACY,)
DEFAULT_ACCOUNT_TIER = TIER_FREE

# What the paid tier costs per billing interval, in cents. Shown before checkout; Stripe charges by
# STRIPE_PRICE_MONTHLY and STRIPE_PRICE_ANNUAL, so change the Stripe prices together with these.
PAID_PRICE_CURRENCY = "usd"
PAID_PRICES = {"month": 500, "year": 4800}
ACCOUNT_TIER_PATTERN = rf"^({'|'.join(ACCOUNT_TIERS)})$"

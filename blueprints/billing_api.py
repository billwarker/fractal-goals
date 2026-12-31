import logging

from flask import Blueprint, jsonify, request

from blueprints.api_utils import service_call
from blueprints.auth_api import token_required
from extensions import limiter
from services.billing_service import BillingService, BillingUnavailable, BillingWebhookVerificationError
from services.ops_log import log_ops_event
from validators import BillingCheckoutSchema, validate_request

logger = logging.getLogger(__name__)

billing_bp = Blueprint('billing', __name__, url_prefix='/api/billing')


@billing_bp.errorhandler(BillingUnavailable)
def billing_unavailable(exc):
    logger.warning("Billing unavailable: %s", exc, exc_info=exc)
    log_ops_event("billing.unavailable", level="error", endpoint=request.endpoint)
    return jsonify({"error": "Billing isn't responding. Please try again.", "code": "billing_unavailable"}), 503


@billing_bp.errorhandler(BillingWebhookVerificationError)
def webhook_rejected(exc):
    logger.warning("Rejected Stripe webhook: %s", exc)
    log_ops_event("billing.webhook_rejected", level="warning")
    return jsonify({"error": "Invalid webhook signature"}), 400


@billing_bp.get('')
@token_required
def get_plan(current_user):
    return service_call(lambda db: BillingService(db).get_plan(current_user.id), "Error fetching the plan")


@billing_bp.post('/checkout')
@limiter.limit("10 per minute")
@token_required
@validate_request(BillingCheckoutSchema)
def create_checkout_session(current_user, validated_data):
    return service_call(
        lambda db: BillingService(db).create_checkout_session(current_user.id, validated_data['interval']),
        "Error starting checkout",
    )


@billing_bp.post('/portal')
@limiter.limit("10 per minute")
@token_required
def create_portal_session(current_user):
    return service_call(
        lambda db: BillingService(db).create_portal_session(current_user.id), "Error opening the billing portal",
    )


@billing_bp.post('/webhook')
@limiter.limit("300 per minute")
def handle_stripe_webhook():
    """Any status but 2xx makes Stripe send the event again."""
    body, signature = request.get_data(cache=False), request.headers.get('Stripe-Signature')
    return service_call(
        lambda db: (BillingService(db).process_webhook(body=body, signature=signature), None, 200),
        "Error processing Stripe webhook",
    )

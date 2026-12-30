"""Buying, managing and losing the paid plan, against a stand-in for Stripe's API.

Webhook signatures are checked by the real SDK; only the network calls are replaced.
"""
import hashlib
import hmac
import json
import time
from types import SimpleNamespace

import pytest
import stripe
from sqlalchemy import text
from sqlalchemy.exc import OperationalError

from config import Config
from tests.conftest import session_headers_for
from models import AppSetting, User
from services import billing_service
from services.admin_service import AdminService
from services.billing_service import BillingService
from services.quota_service import QuotaService
from services.user_service import UserService

SECRET = 'whsec_test'
CUSTOMER = 'cus_1'
MB = 1024 * 1024


def subscription(sub_id='sub_1', status='active', created=100, **fields):
    return stripe.StripeObject.construct_from({
        'id': sub_id, 'status': status, 'created': created, 'cancel_at': None, 'cancel_at_period_end': False,
        'items': {'data': [{'current_period_end': 1_800_000_000, 'price': {'recurring': {'interval': 'month'}}}]},
        **fields,
    }, 'key')


class FakeStripe:
    """Holds one customer's subscriptions and records each write as (call, argument)."""

    def __init__(self):
        self.subscriptions, self.open_sessions, self.calls, self.failure = [], [], [], None
        self.on_call = lambda name: None
        self.construct_event = stripe.StripeClient('rk_test_x').construct_event
        self.v1 = SimpleNamespace(
            customers=SimpleNamespace(create=self._call('customer.create', id=CUSTOMER),
                                      update=self._call('customer.update'), delete=self._call('customer.delete')),
            checkout=SimpleNamespace(sessions=SimpleNamespace(
                create=self._call('checkout.create', url='https://checkout.stripe.test/1'),
                list=self._list('open_sessions', {'customer': CUSTOMER, 'status': 'open'}),
                expire=self._call('checkout.expire'))),
            billing_portal=SimpleNamespace(sessions=SimpleNamespace(
                create=self._call('portal.create', url='https://billing.stripe.test/1'))),
            subscriptions=SimpleNamespace(
                list=self._list('subscriptions', {'customer': CUSTOMER, 'status': 'all', 'limit': 100}),
                update=self._call('subscription.update'), cancel=self._call('subscription.cancel')),
        )

    def _answer(self, value):
        if self.failure:
            raise self.failure
        return value

    def _list(self, name, expected):
        def call(params):
            assert params == expected
            self.on_call(f'{name}.list')
            return self._answer(SimpleNamespace(data=list(getattr(self, name))))
        return call

    def _call(self, name, **result):
        def call(*args):
            self._answer(None)
            self.on_call(name)
            self.calls.append((name, *args))
            return SimpleNamespace(**result)
        return call

    def names(self):
        return [call[0] for call in self.calls]


@pytest.fixture
def fake_stripe(monkeypatch):
    fake = FakeStripe()
    for name, value in {
        'STRIPE_SECRET_KEY': 'rk_test_x', 'STRIPE_WEBHOOK_SECRET': SECRET,
        'STRIPE_PRICE_MONTHLY': 'price_month', 'STRIPE_PRICE_ANNUAL': 'price_year',
        'APP_BASE_URL': 'https://my.example.test',
    }.items():
        monkeypatch.setattr(Config, name, value)
    monkeypatch.setattr(billing_service, 'stripe_client', lambda: fake)
    return fake


@pytest.fixture
def selling(db_session, fake_stripe):
    db_session.add(AppSetting(key='feature_flags', value={'billing_enabled': True}))
    db_session.commit()
    return fake_stripe


@pytest.fixture
def customer(db_session, test_user):
    test_user.stripe_customer_id = CUSTOMER
    db_session.commit()
    return test_user


def send(client, event_type='customer.subscription.updated', subject=None, secret=SECRET):
    body = json.dumps({
        'id': 'evt_1', 'object': 'event', 'type': event_type,
        'data': {'object': subject or {'id': 'sub_1', 'customer': CUSTOMER}},
    })
    now = int(time.time())
    signature = hmac.new(secret.encode(), f'{now}.{body}'.encode(), hashlib.sha256).hexdigest()
    return client.post('/api/billing/webhook', data=body, headers={'Stripe-Signature': f't={now},v1={signature}'})


def reload(db_session, user):
    db_session.expire_all()
    return db_session.get(User, user.id)


# ----- Buying -----

def test_nobody_can_buy_until_the_flag_is_on(authed_client, fake_stripe):
    assert authed_client.get('/api/billing').get_json()['can_subscribe'] is False
    response = authed_client.post('/api/billing/checkout', json={'interval': 'month'})
    assert (response.status_code, response.get_json()['code']) == (503, 'billing_unavailable')
    assert fake_stripe.calls == []


@pytest.mark.parametrize('interval, price', [('month', 'price_month'), ('year', 'price_year')])
def test_checkout_sells_the_servers_price(authed_client, selling, db_session, test_user, interval, price):
    response = authed_client.post('/api/billing/checkout', json={'interval': interval, 'price': 'price_mine'})

    assert response.get_json() == {'url': 'https://checkout.stripe.test/1'}
    params = selling.calls[-1][1]
    assert params['line_items'] == [{'price': price, 'quantity': 1}]
    assert params['customer'] == CUSTOMER
    assert params['managed_payments'] == {'enabled': True}
    assert not {'payment_method_types', 'automatic_tax'} & params.keys()  # refused with Managed Payments
    assert reload(db_session, test_user).stripe_customer_id == CUSTOMER
    assert reload(db_session, test_user).membership_tier == 'free'


def test_checkout_refuses_an_unknown_interval(authed_client, selling):
    assert authed_client.post('/api/billing/checkout', json={'interval': 'week'}).status_code == 400


def test_a_second_checkout_closes_the_first(authed_client, selling, customer):
    selling.open_sessions = [SimpleNamespace(id='cs_old')]
    assert authed_client.post('/api/billing/checkout', json={'interval': 'month'}).status_code == 200
    assert selling.names() == ['checkout.expire', 'checkout.create']


@pytest.mark.parametrize('status', ['active', 'past_due', 'unpaid', 'paused'])
def test_an_open_subscription_blocks_a_second_one(authed_client, selling, customer, status):
    """Even before its webhook has arrived."""
    selling.subscriptions = [subscription(status=status)]
    response = authed_client.post('/api/billing/checkout', json={'interval': 'month'})
    assert (response.status_code, response.get_json()['code']) == (409, 'subscription_exists')
    assert selling.calls == []


@pytest.mark.parametrize('tier', ['paid', 'legacy'])
def test_accounts_with_full_access_are_not_sold_a_plan(authed_client, selling, db_session, test_user, tier):
    test_user.membership_tier = tier
    db_session.commit()
    response = authed_client.post('/api/billing/checkout', json={'interval': 'month'})
    assert (response.status_code, response.get_json()['code']) == (409, 'already_paid')


def test_stripe_being_down_is_a_clear_error(authed_client, selling):
    selling.failure = stripe.APIConnectionError('down')
    response = authed_client.post('/api/billing/checkout', json={'interval': 'month'})
    assert (response.status_code, response.get_json()['code']) == (503, 'billing_unavailable')


def test_the_portal_opens_only_for_the_callers_own_customer(client, fake_stripe, db_session, customer):
    other = User(username='other', email='other@example.com', terms_accepted_version=Config.TERMS_VERSION,
                 privacy_accepted_version=Config.PRIVACY_VERSION)
    other.set_password('Password123')
    db_session.add(other)
    db_session.commit()

    assert client.post('/api/billing/portal', headers=session_headers_for(other)).status_code == 409
    assert client.post('/api/billing/portal', headers=session_headers_for(customer)).status_code == 200
    assert [call[1]['customer'] for call in fake_stripe.calls] == [CUSTOMER]


@pytest.mark.parametrize('method, path', [('get', ''), ('post', '/checkout'), ('post', '/portal')])
def test_billing_needs_a_signed_in_account(client, selling, method, path):
    assert getattr(client, method)(f'/api/billing{path}').status_code == 401


def test_declining_new_terms_does_not_trap_a_subscriber(authed_client, selling, db_session, customer):
    customer.terms_accepted_version = 'old'
    db_session.commit()
    assert authed_client.get('/api/billing').status_code == 200
    assert authed_client.post('/api/billing/portal').status_code == 200
    assert authed_client.post('/api/billing/checkout', json={'interval': 'month'}).status_code == 403


# ----- Webhooks -----

def test_a_forged_webhook_changes_nothing(client, fake_stripe, db_session, customer):
    fake_stripe.subscriptions = [subscription()]
    assert send(client, secret='whsec_wrong').status_code == 400
    assert client.post('/api/billing/webhook', data='{}').status_code == 400
    assert reload(db_session, customer).membership_tier == 'free'


@pytest.mark.parametrize('status, tier', [
    ('active', 'paid'), ('trialing', 'paid'), ('past_due', 'paid'),
    ('unpaid', 'free'), ('paused', 'free'), ('canceled', 'free'),
    ('incomplete', 'free'), ('incomplete_expired', 'free'),
])
def test_each_status_gives_its_tier(client, fake_stripe, db_session, customer, status, tier):
    fake_stripe.subscriptions = [subscription()]
    send(client)
    assert reload(db_session, customer).membership_tier == 'paid'
    fake_stripe.subscriptions = [subscription(status=status)]
    assert send(client).status_code == 200
    user = reload(db_session, customer)
    assert (user.membership_tier, user.subscription_status) == (tier, status)


def test_the_plan_shows_when_it_renews_and_when_it_ends(client, authed_client, fake_stripe, customer):
    fake_stripe.subscriptions = [subscription()]
    send(client)
    shown = authed_client.get('/api/billing').get_json()
    assert shown['subscription']['interval'] == 'month'
    assert shown['subscription']['period_end'].startswith('2027-01-15')
    assert shown['subscription']['ends_at'] is None

    for fields in ({'cancel_at_period_end': True}, {'cancel_at': 1_800_000_000}):
        fake_stripe.subscriptions = [subscription(**fields)]
        send(client)
        assert authed_client.get('/api/billing').get_json()['subscription']['ends_at'].startswith('2027-01-15')


def test_a_late_event_cannot_undo_a_cancellation(client, fake_stripe, db_session, customer):
    fake_stripe.subscriptions = [subscription()]
    send(client)
    assert reload(db_session, customer).membership_tier == 'paid'
    fake_stripe.subscriptions = [subscription(status='canceled')]
    send(client, 'customer.subscription.deleted')
    send(client, 'invoice.paid', {'id': 'in_1', 'customer': CUSTOMER})
    user = reload(db_session, customer)
    assert (user.membership_tier, user.stripe_subscription_id) == ('free', None)


def test_an_old_cancelled_subscription_does_not_hide_a_live_one(client, fake_stripe, db_session, customer):
    fake_stripe.subscriptions = [subscription('sub_2', 'canceled', created=200), subscription('sub_1', created=100)]
    send(client)
    user = reload(db_session, customer)
    assert (user.membership_tier, user.stripe_subscription_id) == ('paid', 'sub_1')


@pytest.mark.parametrize('tier', ['paid', 'legacy'])
def test_access_an_admin_granted_survives_stripe_events(client, fake_stripe, db_session, customer, tier):
    customer.membership_tier = tier
    db_session.commit()
    fake_stripe.subscriptions = [subscription(status='canceled')]
    send(client)
    assert reload(db_session, customer).membership_tier == tier


def test_legacy_survives_a_whole_subscription(client, fake_stripe, db_session, customer):
    customer.membership_tier = 'legacy'
    db_session.commit()
    for status in ('active', 'canceled'):
        fake_stripe.subscriptions = [subscription(status=status)]
        send(client)
    assert reload(db_session, customer).membership_tier == 'legacy'


@pytest.mark.parametrize('before, after', [(100 * MB, 200 * MB), (7 * MB, 7 * MB)])
def test_storage_follows_the_tier_unless_an_admin_set_it(client, fake_stripe, db_session, customer, before, after):
    db_session.add(AppSetting(key='tier_default_limits', value={'storage_limit_bytes': {'paid': 200 * MB}}))
    customer.storage_limit_bytes = before
    db_session.commit()
    fake_stripe.subscriptions = [subscription()]
    send(client)
    assert reload(db_session, customer).storage_limit_bytes == after
    fake_stripe.subscriptions = [subscription(status='canceled')]
    send(client)
    assert reload(db_session, customer).storage_limit_bytes == before


def test_stripe_failing_mid_webhook_asks_for_a_retry(client, fake_stripe, db_session, customer):
    fake_stripe.failure = stripe.APIConnectionError('down')
    assert send(client).status_code == 503


def test_events_for_nobody_and_events_we_ignore_are_accepted(client, fake_stripe):
    assert send(client).get_json()['processed'] is False
    assert send(client, 'product.created', {'id': 'prod_1'}).get_json()['processed'] is False


def test_only_the_first_subscriber_trips_the_wire(client, fake_stripe, customer, monkeypatch):
    events = []
    monkeypatch.setattr(billing_service, 'log_ops_event', lambda event, **fields: events.append(event))
    fake_stripe.subscriptions = [subscription()]
    send(client)
    send(client)
    assert events == ['billing.tier_changed', 'billing.first_subscriber']


@pytest.mark.parametrize('event_type', ['charge.refunded', 'charge.dispute.created', 'radar.early_fraud_warning.created'])
def test_money_at_risk_is_logged_for_review(client, fake_stripe, monkeypatch, event_type):
    events = []
    monkeypatch.setattr(billing_service, 'log_ops_event', lambda event, **fields: events.append(event))
    assert send(client, event_type, {'id': 'ch_1'}).status_code == 200
    assert events == ['billing.review_needed']


def test_two_live_subscriptions_are_flagged(client, fake_stripe, customer, monkeypatch):
    events = []
    monkeypatch.setattr(billing_service, 'log_ops_event', lambda event, **fields: events.append(event))
    fake_stripe.subscriptions = [subscription('sub_1'), subscription('sub_2', created=200)]
    send(client)
    assert 'billing.review_needed' in events


# ----- Races -----

def in_another_connection(change):
    """What another request does to the user meanwhile. Fails rather than waits if the row is locked."""
    import models
    with models.get_engine().begin() as connection:
        connection.execute(text("SET LOCAL lock_timeout = '200ms'"))
        connection.execute(text(f"UPDATE users SET {change} WHERE stripe_customer_id = '{CUSTOMER}'"))


def test_a_payment_landing_during_a_second_checkout_is_seen(authed_client, selling, customer):
    selling.open_sessions = [SimpleNamespace(id='cs_old')]

    def pay(name):
        if name == 'open_sessions.list':
            selling.subscriptions = [subscription()]
    selling.on_call = pay
    response = authed_client.post('/api/billing/checkout', json={'interval': 'month'})
    assert response.get_json()['code'] == 'subscription_exists'
    assert 'checkout.create' not in selling.names()


def test_an_account_closed_while_its_customer_was_made_cannot_buy(authed_client, selling, test_user, monkeypatch):
    lock, seen = BillingService.lock_user, []

    def lock_after_closure(self, user_id):
        seen.append(user_id)
        if len(seen) == 2:
            in_another_connection('erasure_requested_at = now()')
        return lock(self, user_id)
    monkeypatch.setattr(BillingService, 'lock_user', lock_after_closure)
    response = authed_client.post('/api/billing/checkout', json={'interval': 'month'})
    assert response.get_json()['code'] == 'account_deletion_scheduled'
    assert 'checkout.create' not in selling.names()


def test_checkout_holds_the_account_until_it_is_done(authed_client, selling, customer):
    blocked = []

    def interfere(name):
        if name == 'checkout.create':
            with pytest.raises(OperationalError):
                in_another_connection("subscription_status = 'x'")
            blocked.append(name)
    selling.on_call = interfere
    assert authed_client.post('/api/billing/checkout', json={'interval': 'month'}).status_code == 200
    assert blocked


def test_waiting_too_long_for_the_account_asks_for_a_retry(client, fake_stripe, customer, monkeypatch):
    import models
    monkeypatch.setattr(billing_service, 'LOCK_TIMEOUT', '100ms')
    with models.get_engine().begin() as connection:
        connection.execute(text(f"SELECT 1 FROM users WHERE id = '{customer.id}' FOR UPDATE"))
        assert send(client).status_code == 503


def test_a_payment_that_slips_past_a_closure_does_not_renew(client, fake_stripe, customer):
    in_another_connection('erasure_requested_at = now()')
    fake_stripe.subscriptions = [subscription()]
    send(client)
    assert fake_stripe.calls == [('subscription.update', 'sub_1', {'cancel_at_period_end': True})]


def test_a_customer_deleted_at_stripe_is_replaced(authed_client, selling, db_session, test_user):
    test_user.stripe_customer_id = 'cus_gone'
    db_session.commit()
    sessions = selling.v1.checkout.sessions
    listing = sessions.list

    def list_open(params):
        if params['customer'] == 'cus_gone':
            raise stripe.InvalidRequestError('No such customer', 'customer', code='resource_missing')
        return listing(params)
    sessions.list = list_open
    assert authed_client.post('/api/billing/checkout', json={'interval': 'month'}).status_code == 200
    assert reload(db_session, test_user).stripe_customer_id == CUSTOMER


# ----- Closing the account -----


@pytest.mark.parametrize('status, call', [
    ('active', 'subscription.update'), ('past_due', 'subscription.cancel'), ('canceled', None),
])
def test_deleting_the_account_stops_every_future_charge(db_session, fake_stripe, customer, status, call):
    fake_stripe.subscriptions = [subscription(status=status)]
    fake_stripe.open_sessions = [SimpleNamespace(id='cs_open')]
    _, error, _ = UserService(db_session).delete_account(customer.id, {'password': 'Password123'})
    assert error is None
    assert fake_stripe.names() == ['checkout.expire', *([call] if call else [])]


def test_an_account_is_not_scheduled_for_deletion_while_it_could_still_be_charged(db_session, fake_stripe, customer):
    fake_stripe.failure = stripe.APIConnectionError('down')
    _, error, status = UserService(db_session).delete_account(customer.id, {'password': 'Password123'})
    assert status == 503 and "couldn't cancel" in error
    assert reload(db_session, customer).erasure_requested_at is None


@pytest.mark.parametrize('missing, status', [('customer', 200), ('id', 503)])
def test_only_a_missing_customer_means_nothing_to_cancel(db_session, fake_stripe, customer, missing, status):
    """Stripe names the parameter: 'customer' for the customer, 'id' for a subscription."""
    fake_stripe.failure = stripe.InvalidRequestError('gone', missing, code='resource_missing')
    result = UserService(db_session).delete_account(customer.id, {'password': 'Password123'})
    assert result[2] == status


def test_the_erasure_sweep_keeps_the_account_until_stripe_has_let_go(db_session, fake_stripe, customer):
    import datetime
    customer.erasure_requested_at = datetime.datetime(2020, 1, 1)
    db_session.commit()
    user_id = customer.id

    fake_stripe.failure = stripe.APIConnectionError('down')
    assert UserService(db_session).execute_due_erasures()['deleted_count'] == 0
    fake_stripe.failure = stripe.InvalidRequestError('gone', 'id', code='resource_missing')
    assert UserService(db_session).execute_due_erasures()['deleted_user_ids'] == [user_id]


def test_closing_an_account_that_never_paid_does_not_need_stripe(db_session, test_user, monkeypatch):
    monkeypatch.setattr(Config, 'STRIPE_SECRET_KEY', '')
    BillingService(db_session).stop_renewal(test_user)
    BillingService.delete_customer(test_user)


@pytest.mark.parametrize('close', [
    lambda service, user, admin: service.soft_delete_user(user.id, admin),
    lambda service, user, admin: service.update_user(user.id, {'is_active': False}),
])
def test_an_admin_closing_an_account_stops_its_charges(db_session, fake_stripe, customer, close):
    from services.admin_service import AdminService
    admin = SimpleNamespace(id='admin', username='admin', email='admin@example.com')
    fake_stripe.subscriptions = [subscription()]

    fake_stripe.failure = stripe.APIConnectionError('down')
    assert close(AdminService(db_session), customer, admin)[2] == 503
    assert reload(db_session, customer).is_active is True
    fake_stripe.failure = None
    assert close(AdminService(db_session), customer, admin)[1] is None
    assert reload(db_session, customer).is_active is False
    assert fake_stripe.names() == ['subscription.update']


def test_a_failed_hard_delete_keeps_the_storage_connections(db_session, fake_stripe, customer, monkeypatch):
    from services.admin_service import AdminService
    from services.storage_connection_service import StorageConnectionService
    disconnected = []
    monkeypatch.setattr(StorageConnectionService, 'disconnect_all', lambda self, user_id: disconnected.append(user_id))
    fake_stripe.failure = stripe.APIConnectionError('down')
    _, _, status = AdminService(db_session).hard_delete_user(customer.id, SimpleNamespace(id='admin'))
    assert (status, disconnected) == (503, [])


def test_stripe_follows_a_changed_email(db_session, fake_stripe, customer):
    data = {'password': 'Password123', 'email': 'new@example.com'}
    assert UserService(db_session).update_email(customer.id, data)[1] is None
    assert fake_stripe.calls == [('customer.update', CUSTOMER, {'email': 'new@example.com'})]
    fake_stripe.failure = stripe.APIConnectionError('down')
    assert UserService(db_session).update_email(customer.id, {**data, 'email': 'newer@example.com'})[1] is None


# ----- What the clients and admins read -----

def test_the_plan_says_what_paid_allows(authed_client, fake_stripe):
    limits = authed_client.get('/api/billing').get_json()['paid_limits']
    assert limits['fractals'] == 10
    assert 'storage' not in limits


def test_reaching_a_limit_is_coded_so_clients_can_offer_paid(db_session, test_user):
    quotas = QuotaService(db_session)
    _, error, status = quotas.check_available(test_user.id, 'fractals', 100)
    assert (status, error['code'], error['resource'], error['limit']) == (403, 'quota_reached', 'fractals', 1)
    _, error, _ = quotas.check_storage_available(test_user.id, 10 ** 12)
    assert (error['code'], error['resource']) == ('quota_reached', 'storage')


@pytest.mark.parametrize('key, page', [('rk_test_1', 'test/customers'), ('sk_live_1', 'customers')])
def test_admins_see_the_subscription_and_its_stripe_page(client, fake_stripe, db_session, customer, monkeypatch, key, page):
    fake_stripe.subscriptions = [subscription()]
    send(client)
    monkeypatch.setattr(Config, 'STRIPE_SECRET_KEY', key)
    shown = AdminService(db_session).serialize_admin_user(reload(db_session, customer))['subscription']
    assert (shown['status'], shown['stripe_url']) == ('active', f'https://dashboard.stripe.com/{page}/{CUSTOMER}')

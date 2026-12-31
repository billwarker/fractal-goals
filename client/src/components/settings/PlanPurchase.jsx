import React, { useState } from 'react';

import { sellsPlans } from '../../platform';
import { formatPrice, yearlySaving } from '../../utils/billingPlan';
import { formatError } from '../../utils/mutationNotify';
import notify from '../../utils/notify';
import Button from '../atoms/Button';
import Radio from '../atoms/Radio';
import LoadingState from '../common/LoadingState';
import styles from './PlanPurchase.module.css';

const PER = { month: 'a month', year: 'a year' };

const PAYMENT_NOTES = {
    confirmed: 'Payment confirmed. You now have the Paid plan.',
    slow: 'Your payment is taking longer than usual to confirm. You don’t need to pay again; check back in a few minutes.',
};

const reportFailure = (error) => notify.error(formatError(error));

/** Not while a payment is being confirmed, or it could be made twice. */
const canUpgrade = ({ plan, payment }) => Boolean(sellsPlans && plan?.can_subscribe && !payment);

function UpgradeOffer({ billing: { plan, subscribe, isOpening } }) {
    const [interval, setInterval] = useState('month');
    const { fractals, goals, sessions } = plan.paid_limits;
    const saving = yearlySaving(plan.prices);
    return (
        <div className={styles.offer}>
            <p className={styles.pitch}>
                Paid raises your limits to {fractals.toLocaleString()} fractals, {goals.toLocaleString()} goals
                and {sessions.toLocaleString()} sessions.
            </p>
            <div role="radiogroup" aria-label="Billing" className={styles.prices}>
                {plan.prices.map((price) => (
                    <Radio
                        key={price.interval}
                        name="billing-interval"
                        value={price.interval}
                        checked={interval === price.interval}
                        onChange={() => setInterval(price.interval)}
                        className={styles.price}
                        label={(
                            <span>
                                {formatPrice(price)} {PER[price.interval]}
                                {price.interval === 'year' && saving > 0 && <span className={styles.saving}> · save {saving}%</span>}
                            </span>
                        )}
                    />
                ))}
            </div>
            <Button size="sm" className={styles.action} isLoading={isOpening} onClick={() => subscribe(interval).catch(reportFailure)}>
                Upgrade to Paid
            </Button>
            <p className={styles.terms}>
                Tax may be added, and checkout may show the price in your currency. Renews until you cancel; cancel any time.
            </p>
        </div>
    );
}

/** Opens Stripe's portal: cards, invoices and cancelling. */
export function ManageBilling({ billing, needsPayment }) {
    if (!sellsPlans || !billing.plan?.can_manage) return null;
    return (
        <Button
            variant={needsPayment ? 'primary' : 'secondary'}
            size="sm"
            className={styles.action}
            isLoading={billing.isOpening && !canUpgrade(billing)}
            onClick={() => billing.manage().catch(reportFailure)}
        >
            {needsPayment ? 'Update payment' : 'Manage billing'}
        </Button>
    );
}

/** Buying the paid plan on Stripe's checkout, and what became of a purchase that just came back. */
function PlanPurchase({ billing }) {
    const { payment, closedCheckout } = billing;
    const offered = canUpgrade(billing);
    return (
        <>
            {payment === 'confirming' && <LoadingState variant="inline" label="Confirming your payment…" />}
            {PAYMENT_NOTES[payment] && <p role="status" className={styles.note}>{PAYMENT_NOTES[payment]}</p>}
            {closedCheckout && offered && <p role="status" className={styles.note}>Checkout was closed. You haven’t been charged.</p>}
            {offered && <UpgradeOffer billing={billing} />}
        </>
    );
}

export default PlanPurchase;

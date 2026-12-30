import React from 'react';

import { formatDateValue } from '../../utils/dateUtils';
import styles from '../../pages/Admin.module.css';

const BILLED = { month: 'Billed monthly', year: 'Billed yearly' };

function describeDates({ ends_at: endsAt, period_end: periodEnd, interval }) {
    if (endsAt) return `Ends ${formatDateValue(endsAt)}`;
    if (periodEnd) return `${BILLED[interval] || 'Billed'} · current period ends ${formatDateValue(periodEnd)}`;
    return 'No subscription. Access comes from the tier set here.';
}

/** A user's Stripe subscription, with a link to them in Stripe's dashboard. */
export default function SubscriptionStatus({ subscription = {} }) {
    return (
        <div className={styles.accessStatusRow}>
            <span>Subscription</span>
            <strong>{(subscription.status || 'none').replace(/_/g, ' ')}</strong>
            <p>{describeDates(subscription)}</p>
            {subscription.stripe_url && (
                <a href={subscription.stripe_url} target="_blank" rel="noopener noreferrer">Open in Stripe</a>
            )}
        </div>
    );
}

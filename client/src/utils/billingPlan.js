// How a plan and its subscription read. The iPhone shows the same words (BillingPlan.swift); both are
// checked against tests/fixtures/billing_plan_cases.json.

const capitalize = (value) => value.charAt(0).toUpperCase() + value.slice(1);

const BILLED = { month: 'billed monthly', year: 'billed yearly' };

function describe({ status = 'none', interval, period_end: periodEnd, ends_at: endsAt }, formatDate) {
    if (status === 'active' || status === 'trialing') {
        if (endsAt) return `Ends ${formatDate(endsAt)}. Your account then moves to Free, and nothing is deleted.`;
        return [periodEnd && `Renews ${formatDate(periodEnd)}`, BILLED[interval]].filter(Boolean).join(' · ');
    }
    if (status === 'past_due') return 'Your last payment didn’t go through. You keep full access while it’s retried.';
    if (status === 'unpaid') return 'Paid access stopped because a payment didn’t go through.';
    if (status === 'paused') return 'Your subscription is paused, so paid access has stopped.';
    if (status === 'canceled') return 'Your subscription has ended. Nothing was deleted.';
    return `Subscription: ${status.replace(/_/g, ' ')}`;
}

/** @returns {{ title: string, description: string, needsPayment: boolean }} */
export function describePlan({ tier = 'free', subscription }, formatDate) {
    const details = subscription ?? {};
    return {
        title: `${capitalize(tier)} plan`,
        description: describe(details, formatDate),
        needsPayment: ['past_due', 'unpaid'].includes(details.status),
    };
}

/** "US$5": whole amounts without cents, and always naming the currency. */
export function formatPrice({ amount, currency }) {
    const code = currency.toUpperCase();
    const value = amount / 100;
    const digits = Number.isInteger(value) ? 0 : 2;
    const figure = value.toLocaleString(undefined, { minimumFractionDigits: digits, maximumFractionDigits: digits });
    return code === 'USD' ? `US$${figure}` : `${figure} ${code}`;
}

/** How much less a year costs than twelve months, as a whole percent. */
export function yearlySaving(prices) {
    const amount = (interval) => prices.find((price) => price.interval === interval)?.amount;
    const [month, year] = [amount('month'), amount('year')];
    return month && year ? Math.max(0, Math.round((1 - year / (month * 12)) * 100)) : 0;
}

import React from 'react';
import { render, screen } from '@testing-library/react';

import SubscriptionStatus from '../SubscriptionStatus';

describe('SubscriptionStatus', () => {
    it('shows a subscription and links to the customer in Stripe', () => {
        render(<SubscriptionStatus subscription={{
            status: 'past_due', interval: 'year', period_end: '2027-01-30T15:00:00Z', ends_at: null,
            stripe_url: 'https://dashboard.stripe.com/customers/cus_1',
        }} />);
        expect(screen.getByText('past due')).toBeInTheDocument();
        expect(screen.getByText('Billed yearly · current period ends Jan 30, 2027')).toBeInTheDocument();
        expect(screen.getByRole('link', { name: 'Open in Stripe' })).toHaveAttribute('href', 'https://dashboard.stripe.com/customers/cus_1');
    });

    it('says when access was given without one', () => {
        render(<SubscriptionStatus />);
        expect(screen.getByText(/No subscription/)).toBeInTheDocument();
        expect(screen.queryByRole('link')).not.toBeInTheDocument();
    });
});

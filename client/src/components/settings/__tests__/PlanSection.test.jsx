import React from 'react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { MemoryRouter, useLocation } from 'react-router-dom';

import { publishQuotaReachedFromError } from '../../../utils/quotaReached';
import PlanSection from '../PlanSection';
import QuotaUpgradeOffer from '../QuotaUpgradeOffer';

const mocks = vi.hoisted(() => ({
    billingApi: { getPlan: vi.fn(), startCheckout: vi.fn(), openPortal: vi.fn() },
    getMe: vi.fn(),
    setUser: vi.fn(),
    openPage: vi.fn(),
    showActionToast: vi.fn(),
    notify: { error: vi.fn() },
    state: { sellsPlans: true, support: null },
}));

vi.mock('../../../utils/api/billingApi', () => ({ billingApi: mocks.billingApi }));
vi.mock('../../../utils/api', () => ({ authApi: { getMe: mocks.getMe } }));
vi.mock('../../../utils/notify', () => ({ default: mocks.notify }));
vi.mock('../../../contexts/AuthContext', () => ({ useAuth: () => ({ user: { membership_tier: 'free' }, setUser: mocks.setUser }) }));
vi.mock('../../../contexts/TimezoneContext', () => ({ useTimezone: () => ({ timezone: 'America/Toronto' }) }));
vi.mock('../../../support/supportSession', async (original) => ({ ...(await original()), useSupportSession: () => mocks.state.support }));
vi.mock('../../../platform', async (original) => ({
    ...(await original()),
    openPage: (...args) => mocks.openPage(...args),
    get sellsPlans() { return mocks.state.sellsPlans; },
}));
vi.mock('../../atoms/ActionToast', () => ({ showActionToast: mocks.showActionToast }));

const plan = (fields = {}) => ({
    tier: 'free',
    can_subscribe: true,
    can_manage: false,
    prices: [{ interval: 'month', amount: 500, currency: 'usd' }, { interval: 'year', amount: 4800, currency: 'usd' }],
    paid_limits: { fractals: 10, goals: 1000, sessions: 5000 },
    subscription: { status: 'none', interval: null, period_end: null, ends_at: null },
    ...fields,
});
const paid = (subscription = {}) => plan({
    tier: 'paid', can_subscribe: false, can_manage: true,
    subscription: { status: 'active', interval: 'month', period_end: '2027-01-30T01:12:49Z', ends_at: null, ...subscription },
});
const answer = (data) => mocks.billingApi.getPlan.mockResolvedValue({ data });

function Address() {
    const { pathname, search } = useLocation();
    return <output data-testid="address">{pathname + search}</output>;
}

function show(children = <PlanSection tier="free" status="none" />, entry = '/') {
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    return render(
        <QueryClientProvider client={client}>
            <MemoryRouter initialEntries={[entry]}>{children}<Address /></MemoryRouter>
        </QueryClientProvider>,
    );
}

beforeEach(() => {
    vi.clearAllMocks();
    Object.assign(mocks.state, { sellsPlans: true, support: null });
    mocks.getMe.mockResolvedValue({ data: { membership_tier: 'paid' } });
    mocks.billingApi.startCheckout.mockResolvedValue({ data: { url: 'https://checkout.test/1' } });
    mocks.billingApi.openPortal.mockResolvedValue({ data: { url: 'https://portal.test/1' } });
});

describe('PlanSection', () => {
    it('shows only the plan while purchases are off', async () => {
        answer(plan({ can_subscribe: false }));
        show();
        await waitFor(() => expect(mocks.billingApi.getPlan).toHaveBeenCalled());
        await act(async () => {});
        expect(screen.getByText('Free plan')).toBeInTheDocument();
        expect(screen.getByText('Subscription: none')).toBeInTheDocument();
        expect(screen.queryByRole('button')).not.toBeInTheDocument();
        expect(screen.queryByText(/US\$/)).not.toBeInTheDocument();
    });

    it('sells the chosen interval through checkout', async () => {
        answer(plan());
        show();
        fireEvent.click(await screen.findByRole('radio', { name: /US\$48 a year.*save 20%/ }));
        fireEvent.click(screen.getByRole('button', { name: 'Upgrade to Paid' }));
        await waitFor(() => expect(mocks.openPage).toHaveBeenCalledWith('https://checkout.test/1'));
        expect(mocks.billingApi.startCheckout).toHaveBeenCalledWith('year');
    });

    it('says why checkout could not open', async () => {
        answer(plan());
        mocks.billingApi.startCheckout.mockRejectedValue({ response: { status: 503, data: { error: 'Billing isn’t responding.' } } });
        show();
        fireEvent.click(await screen.findByRole('button', { name: 'Upgrade to Paid' }));
        await waitFor(() => expect(mocks.notify.error).toHaveBeenCalledWith('Billing isn’t responding.'));
    });

    it('shows when a subscription renews, in the account’s timezone, and opens the portal', async () => {
        answer(paid());
        show();
        expect(await screen.findByText('Renews Jan 29, 2027 · billed monthly')).toBeInTheDocument();
        expect(screen.queryByRole('radio')).not.toBeInTheDocument();
        fireEvent.click(screen.getByRole('button', { name: 'Manage billing' }));
        await waitFor(() => expect(mocks.openPage).toHaveBeenCalledWith('https://portal.test/1'));
    });

    it('asks for a new card after a failed payment', async () => {
        answer(paid({ status: 'past_due' }));
        show();
        expect(await screen.findByRole('button', { name: 'Update payment' })).toBeInTheDocument();
    });

    it('sells and manages nothing in the iPhone app', async () => {
        mocks.state.sellsPlans = false;
        answer(plan({ can_manage: true }));
        show();
        await waitFor(() => expect(mocks.billingApi.getPlan).toHaveBeenCalled());
        await act(async () => {});
        expect(screen.queryByRole('button')).not.toBeInTheDocument();
    });

    it('asks nothing of billing in a support session', async () => {
        mocks.state.support = { id: 's' };
        show(<PlanSection tier="paid" status="active" />);
        expect(screen.getByText('Paid plan')).toBeInTheDocument();
        expect(mocks.billingApi.getPlan).not.toHaveBeenCalled();
    });

    describe('back from Stripe', () => {
        beforeEach(() => vi.useFakeTimers({ shouldAdvanceTime: true }));
        afterEach(() => vi.useRealTimers());

        it('confirms a payment once the webhook lands, without offering to pay twice', async () => {
            answer(plan());
            show(undefined, '/?settings=account&billing=success');
            expect(await screen.findByText('Confirming your payment…')).toBeInTheDocument();
            expect(screen.queryByRole('button', { name: 'Upgrade to Paid' })).not.toBeInTheDocument();
            expect(screen.getByTestId('address')).toHaveTextContent('/?settings=account');
            expect(screen.getByTestId('address')).not.toHaveTextContent('billing');

            answer(paid());
            await act(() => vi.advanceTimersByTimeAsync(2100));
            expect(await screen.findByText(/You now have the Paid plan/)).toBeInTheDocument();
            await waitFor(() => expect(mocks.setUser).toHaveBeenCalledWith({ membership_tier: 'paid' }));

            const calls = mocks.billingApi.getPlan.mock.calls.length;
            await act(() => vi.advanceTimersByTimeAsync(10_000));
            expect(mocks.billingApi.getPlan).toHaveBeenCalledTimes(calls);
        });

        it('stops waiting after a minute and says not to pay again', async () => {
            answer(plan());
            show(undefined, '/?billing=success');
            await screen.findByText('Confirming your payment…');
            await act(() => vi.advanceTimersByTimeAsync(61_000));
            expect(screen.getByText(/You don’t need to pay again/)).toBeInTheDocument();
            expect(screen.queryByRole('button', { name: 'Upgrade to Paid' })).not.toBeInTheDocument();
        });

        it('reassures after a closed checkout', async () => {
            answer(plan());
            show(undefined, '/?billing=cancelled');
            expect(await screen.findByText(/You haven’t been charged/)).toBeInTheDocument();
            expect(screen.getByRole('button', { name: 'Upgrade to Paid' })).toBeInTheDocument();
        });
    });
});

describe('QuotaUpgradeOffer', () => {
    const refuse = (resource, limit, nested = false) => {
        const body = { code: 'quota_reached', resource, limit, error: 'Quota reached' };
        return act(async () => publishQuotaReachedFromError({ response: { data: nested ? { error: body } : body } }));
    };

    it.each([false, true])('offers a plan that raises the limit and opens it (nested error: %s)', async (nested) => {
        answer(plan());
        show(<QuotaUpgradeOffer />, '/root/goals?goal=g');
        await refuse('fractals', 1, nested);
        await waitFor(() => expect(mocks.showActionToast).toHaveBeenCalledTimes(1));
        const toast = mocks.showActionToast.mock.calls[0][0];
        expect(toast.message).toBe('The Paid plan allows 10.');
        act(() => toast.onAction());
        expect(screen.getByTestId('address')).toHaveTextContent('/root/goals?goal=g&settings=account');
    });

    it.each([
        ['Paid would not raise it', 'storage', 100, plan()],
        ['the limit is already higher', 'fractals', 10, plan()],
        ['purchases are off', 'fractals', 1, plan({ can_subscribe: false })],
    ])('stays quiet when %s', async (_why, resource, limit, current) => {
        answer(current);
        show(<QuotaUpgradeOffer />);
        await refuse(resource, limit);
        await waitFor(() => expect(mocks.billingApi.getPlan).toHaveBeenCalled());
        await act(async () => {});
        expect(mocks.showActionToast).not.toHaveBeenCalled();
    });

    it('stays quiet in the iPhone app', async () => {
        mocks.state.sellsPlans = false;
        show(<QuotaUpgradeOffer />);
        await refuse('fractals', 1);
        expect(mocks.billingApi.getPlan).not.toHaveBeenCalled();
    });
});

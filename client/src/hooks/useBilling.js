import { useEffect, useState } from 'react';
import { useMutation, useQuery } from '@tanstack/react-query';
import { useSearchParams } from 'react-router-dom';

import { useAuth } from '../contexts/AuthContext';
import { isDemoMode } from '../demo/demoMode';
import { openPage } from '../platform';
import { useSupportSession } from '../support/supportSession';
import { authApi } from '../utils/api';
import { billingApi } from '../utils/api/billingApi';
import { queryKeys } from './queryKeys';

const POLL_MS = 2000;
// How long to look for the change a Stripe page made: it reaches the server by webhook, moments later.
const WAIT_MS = { success: 60_000, managed: 10_000 };

export const billingPlanQuery = {
    queryKey: queryKeys.billingPlan(),
    queryFn: async () => (await billingApi.getPlan()).data,
    retry: false,
    staleTime: 0,
};

/** Billing belongs to the signed-in account: the demo has none, and support staff can't see it. */
export function useHasBilling() {
    const supportSession = useSupportSession();
    return !isDemoMode() && !supportSession;
}

/** The `?billing=` a Stripe page came back with (success, cancelled or managed), once; it leaves the address. */
function useBillingReturn() {
    const [params, setParams] = useSearchParams();
    const returned = params.get('billing');
    const [outcome, setOutcome] = useState(returned);
    if (returned && returned !== outcome) setOutcome(returned);

    useEffect(() => {
        if (!returned) return;
        setParams((current) => {
            const next = new URLSearchParams(current);
            next.delete('billing');
            return next;
        }, { replace: true });
    }, [returned, setParams]);

    const [gaveUp, setGaveUp] = useState(false);
    useEffect(() => {
        if (!WAIT_MS[outcome]) return undefined;
        const timer = setTimeout(() => setGaveUp(true), WAIT_MS[outcome]);
        return () => clearTimeout(timer);
    }, [outcome]);

    return { outcome, watching: Boolean(WAIT_MS[outcome]) && !gaveUp };
}

/**
 * The account's plan for Settings, and the ways to change it on Stripe's pages. `payment` follows a
 * purchase that just returned: 'confirming' until the webhook lands, 'confirmed', or 'slow'.
 */
export function useBilling() {
    const { user, setUser } = useAuth();
    const enabled = useHasBilling();
    const { outcome, watching } = useBillingReturn();
    const bought = (plan) => outcome === 'success' && Boolean(plan) && plan.tier !== 'free';
    const { data: plan } = useQuery({
        ...billingPlanQuery,
        enabled,
        // Buying in the Mac app happens in the browser, so look again on return.
        refetchOnWindowFocus: 'always',
        refetchInterval: (query) => (watching && !bought(query.state.data) ? POLL_MS : false),
    });

    // The rest of the app reads the tier from the user, so it follows a change seen here.
    const tier = plan?.tier;
    const userTier = user?.membership_tier;
    useEffect(() => {
        if (!tier || !userTier || tier === userTier) return;
        authApi.getMe().then((response) => setUser(response.data)).catch(() => {});
    }, [tier, userTier, setUser]);

    const checkout = useMutation({
        mutationFn: async (interval) => openPage((await billingApi.startCheckout(interval)).data.url),
    });
    const portal = useMutation({
        mutationFn: async () => openPage((await billingApi.openPortal()).data.url),
    });

    let payment = null;
    if (outcome === 'success' && plan) {
        if (bought(plan)) payment = 'confirmed';
        else payment = watching ? 'confirming' : 'slow';
    }

    return {
        plan,
        payment,
        closedCheckout: outcome === 'cancelled',
        subscribe: checkout.mutateAsync,
        manage: portal.mutateAsync,
        isOpening: checkout.isPending || portal.isPending,
    };
}
